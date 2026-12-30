# One StableHLO operation at a time, written as the specification writes it, against native Reactant.

@testset "elementwise" begin
    @testset "integers, overflow and division: $T" for T in INTS
        vals = T <: Signed ? T[0, 1, -1, 2, -2, 7, -7, 100, typemax(T), typemin(T), typemin(T) + 1] : T[0, 1, 2, 7, 100, typemax(T), typemax(T) - 1, (typemax(T) >> 1) + 1]
        a, b = pairs_of(vals)
        m = MLIR_NAME[T]
        check(binaries(["add", "subtract", "multiply", "divide", "remainder", "maximum", "minimum", "and", "or", "xor", "shift_left", "shift_right_logical", "shift_right_arithmetic"], m, length(a)), a, b; label = "int $T")
        check(unaries(["negate", "not", "count_leading_zeros", "popcnt", (T <: Signed ? ["abs", "sign"] : [])...], m, length(vals)), vals; label = "int unary $T")
        check(compares(m, length(a), T <: Signed ? "SIGNED" : "UNSIGNED"), a, b; label = "int compare $T")
        # XLA reads only the low 6 bits of an exponent and answers 0 for (-1)^-1, so small exponents only
        e = T[0, 1, 2, 3, 5, 0, 1, 2, 3, 5]
        check(binaries(["power"], m, 10), T[0, 1, 2, 3, 7, typemax(T), typemax(T), typemax(T), typemax(T), typemax(T)], e; label = "int power $T")
    end

    @testset "NaN, infinities and signed zeros: $T" for T in (Float32, Float64, Float16)
        vals = T[0, -0.0, 1, -1, 0.5, -2.5, 2.5, 3.5, NaN, Inf, -Inf, floatmax(T), -floatmax(T), floatmin(T)]
        a, b = pairs_of(vals)
        m = MLIR_NAME[T]
        wide = T === Float64 ? 1e-12 : T === Float32 ? 1e-5 : 4e-3
        check(binaries(["add", "subtract", "multiply", "divide", "atan2"], m, length(a)), a, b; backends = BOTH, rtol = wide, label = "float $T")
        # the specification: IEEE-754's `maximum` and `minimum`, a NaN from either side being the answer. XLA
        # compiles them with `xla_cpu_enable_fast_min_max`, which loses a NaN on the right.
        check(binaries(["maximum", "minimum"], m, length(a)), a, b; expect = (x, y) -> (max.(x, y), min.(x, y)), label = "max and min $T")
        check(compares(m, length(a), "FLOAT"), a, b; label = "compare $T")
        check(compares(m, length(a), "TOTALORDER"), a, b; label = "total order $T")
        check(unaries(["negate", "abs", "floor", "ceil", "round_nearest_even", "round_nearest_afz", "sign", "sqrt", "rsqrt", "cbrt", "exponential", "exponential_minus_one", "log", "log_plus_one", "logistic", "tanh"], m, length(vals)), vals; backends = BOTH, rtol = wide, label = "unary $T")
        small = T[0, -0.0, 0.1, -1.25, 3, NaN, Inf, -Inf]
        check(unaries(["sine", "cosine", "tan"], m, 8), small; backends = BOTH, rtol = wide, label = "trig $T")
        check(hlo(mlir(["tensor<14x$m>"], "%0 = stablehlo.is_finite %arg0 : (tensor<14x$m>) -> tensor<14xi1>", ["tensor<14xi1>"], ["%0"])), vals; label = "is_finite $T")
        pa, pb = pairs_of(T[0, 1, -1, 2, -2, 0.5, -0.5, 3, NaN, Inf, -Inf])
        check(binaries(["power"], m, length(pa)), pa, pb; rtol = wide, label = "power $T")
        ra, rb = pairs_of(T[1, -1, 5.5, -5.5, 3, -3, 0.75, NaN, Inf, -Inf, 0])
        check(binaries(["remainder"], m, length(ra)), ra, rb; rtol = wide, label = "remainder $T")
    end

    @testset "the bits of zero and NaN" begin
        a, b = pairs_of(Float32[0, -0.0, 1, NaN])
        f = hlo(mlir(["tensor<16xf32>", "tensor<16xf32>"], """
        %0 = stablehlo.maximum %arg0, %arg1 : tensor<16xf32>
        %1 = stablehlo.minimum %arg0, %arg1 : tensor<16xf32>
        %2 = stablehlo.bitcast_convert %0 : (tensor<16xf32>) -> tensor<16xi32>
        %3 = stablehlo.bitcast_convert %1 : (tensor<16xf32>) -> tensor<16xi32>
        """, ["tensor<16xi32>", "tensor<16xi32>"], ["%2", "%3"]))
        nan(z) = ifelse.(z .== reinterpret(Int32, NaN32), Int32(1), z)
        check((x, y) -> map(nan, f(x, y)), a, b; expect = (x, y) -> (nan(reinterpret.(Int32, max.(x, y))), nan(reinterpret.(Int32, min.(x, y)))), label = "zero bits")
    end

    @testset "conversion from $T" for T in (Float32, Float64, Float16)
        vals = T[0, -0.0, 0.9, -0.9, 1.5, -1.5, 127.9, 128, -129, 255.5, 256, 40000, -40000, NaN, Inf, -Inf]
        T === Float16 || append!(vals, T[2^31, 2^32, -2^31, 1e10, 1e19, 1e20, -1e20])
        check(converts(MLIR_NAME[T], length(vals), ["i8", "i16", "i32", "i64", "ui8", "ui16", "ui32", "ui64", "i1", "f16", "f32", "f64", "complex<f32>"]), vals; label = "convert $T")
    end
    @testset "conversion from $T" for T in INTS
        vals = T[0, 1, 2, 100, typemax(T), typemin(T), typemax(T) >> 1]
        check(converts(MLIR_NAME[T], length(vals), ["i8", "i16", "i32", "i64", "ui8", "ui16", "ui32", "ui64", "i1", "f32", "f64"]), vals; label = "convert $T")
    end
    @testset "Bool" begin
        a, b = pairs_of([false, true])
        check(binaries(["add", "multiply", "maximum", "minimum", "and", "or", "xor"], "i1", 4), a, b; label = "bool")
        check(converts("i1", 4, ["i8", "i32", "ui8", "f32", "f64", "f16"]), a; label = "convert bool")
        check(compares("i1", 4, "UNSIGNED"), a, b; label = "compare bool")
    end

    @testset "clamp" begin
        # the bounds in the wrong order, and NaN in each place
        lo = Float32[0, 2, NaN, 0, 0, -Inf]; x = Float32[5, 1, 1, NaN, 1, -Inf]; hi = Float32[1, 1, 2, 2, NaN, Inf]
        check(hlo(mlir(fill("tensor<6xf32>", 3), "%0 = stablehlo.clamp %arg0, %arg1, %arg2 : tensor<6xf32>", ["tensor<6xf32>"], ["%0"])), lo, x, hi; expect = (l, x, h) -> min.(max.(l, x), h), label = "clamp")
    end

    @testset "complex $T" for T in (Float32, Float64)
        C = Complex{T}
        m = MLIR_NAME[C]
        r = MLIR_NAME[T]
        a = C[1 + 2im, -3 + 0.5im, 0.25 - 1im, -1 - 1im, 2]
        b = C[2 - 1im, 1im, 3 + 3im, -0.5 + 0.1im, -1]
        rt = T === Float32 ? 1e-5 : 1e-12
        check(binaries(["add", "subtract", "multiply", "divide", "power"], m, 5), a, b; rtol = rt, label = "complex")
        check(unaries(["negate", "exponential", "log", "sqrt", "sine", "cosine", "tanh", "sign", "exponential_minus_one", "log_plus_one"], m, 5), a; rtol = rt, label = "complex unary")
        check(hlo(mlir(["tensor<5x$m>"], """
        %0 = stablehlo.real %arg0 : (tensor<5x$m>) -> tensor<5x$r>
        %1 = stablehlo.imag %arg0 : (tensor<5x$m>) -> tensor<5x$r>
        %2 = stablehlo.abs %arg0 : (tensor<5x$m>) -> tensor<5x$r>
        %3 = stablehlo.complex %1, %0 : tensor<5x$m>
        """, ["tensor<5x$r>", "tensor<5x$r>", "tensor<5x$m>"], ["%1", "%2", "%3"])), a; rtol = rt, label = "complex parts")
    end
end

@testset "gather, scatter and dynamic slices" begin
    X = reshape(collect(Float32, 1:12), 4, 3)      # tensor<3x4xf32>
    @testset "dynamic_slice, start out of range" begin
        f = hlo(mlir(["tensor<3x4xf32>", "tensor<i32>", "tensor<i32>"], "%0 = stablehlo.dynamic_slice %arg0, %arg1, %arg2, sizes = [2, 2] : (tensor<3x4xf32>, tensor<i32>, tensor<i32>) -> tensor<2x2xf32>", ["tensor<2x2xf32>"], ["%0"]))
        g = (x, i) -> f(x, maximum(i[1:1]), maximum(i[2:2]))
        check(g, X, Int32[0, 1]; more = ((X, Int32[-5, 9]), (X, Int32[2, 3])), label = "dynamic_slice")
        h = hlo(mlir(["tensor<3x4xf32>", "tensor<2x2xf32>", "tensor<i32>", "tensor<i32>"], "%0 = stablehlo.dynamic_update_slice %arg0, %arg1, %arg2, %arg3 : (tensor<3x4xf32>, tensor<2x2xf32>, tensor<i32>, tensor<i32>) -> tensor<3x4xf32>", ["tensor<3x4xf32>"], ["%0"]))
        k = (x, u, i) -> h(x, u, maximum(i[1:1]), maximum(i[2:2]))
        U = Float32[-1 -2; -3 -4]
        check(k, X, U, Int32[0, 1]; more = ((X, U, Int32[-5, 9]), (X, U, Int32[2, 3])), label = "dynamic_update_slice")
    end
    @testset "gather, start out of range" begin
        f = hlo(mlir(["tensor<3x4xf32>", "tensor<3x2xi64>"], """
        %0 = "stablehlo.gather"(%arg0, %arg1) {dimension_numbers = #stablehlo.gather<offset_dims = [1], collapsed_slice_dims = [0], start_index_map = [0, 1], index_vector_dim = 1>, slice_sizes = array<i64: 1, 2>, indices_are_sorted = false} : (tensor<3x4xf32>, tensor<3x2xi64>) -> tensor<3x2xf32>
        """, ["tensor<3x2xf32>"], ["%0"]))
        check(f, X, Int64[0 2 -1; 1 9 3]; label = "gather")
        # the index vector is the first dimension, and a batching dimension
        g = hlo(mlir(["tensor<3x4xf32>", "tensor<1x3x2xi64>"], """
        %0 = "stablehlo.gather"(%arg0, %arg1) {dimension_numbers = #stablehlo.gather<collapsed_slice_dims = [1], operand_batching_dims = [0], start_indices_batching_dims = [1], start_index_map = [1], index_vector_dim = 0>, slice_sizes = array<i64: 1, 1>, indices_are_sorted = false} : (tensor<3x4xf32>, tensor<1x3x2xi64>) -> tensor<3x2xf32>
        """, ["tensor<3x2xf32>"], ["%0"]))
        check(g, X, reshape(Int64[0, 3, 1, 2, 2, 0], 2, 3, 1); label = "gather batching")
    end
    @testset "scatter: $kind" for (kind, body) in (("add", "%1 = stablehlo.add %a, %b : tensor<f32>"), ("max", "%1 = stablehlo.maximum %a, %b : tensor<f32>"), ("swap", "%1 = stablehlo.subtract %b, %a : tensor<f32>"))
        f = hlo(mlir(["tensor<3x4xf32>", "tensor<3x1xi32>", "tensor<3x4xf32>"], """
        %0 = "stablehlo.scatter"(%arg0, %arg1, %arg2) ({
        ^bb0(%a: tensor<f32>, %b: tensor<f32>):
          $body
          stablehlo.return %1 : tensor<f32>
        }) {scatter_dimension_numbers = #stablehlo.scatter<update_window_dims = [1], inserted_window_dims = [0], scatter_dims_to_operand_dims = [0], index_vector_dim = 1>, indices_are_sorted = false, unique_indices = false} : (tensor<3x4xf32>, tensor<3x1xi32>, tensor<3x4xf32>) -> tensor<3x4xf32>
        """, ["tensor<3x4xf32>"], ["%0"]))
        U = reshape(collect(Float32, 101:112), 4, 3)
        check(f, X, Int32[2 0 2], U; label = "scatter $kind")
        check(f, X, Int32[0 7 -1], U; label = "scatter $kind out of range")
    end
end

@testset "reductions and windows" begin
    X = Float32[1 -2 3; 4 NaN 6; -7 8 Inf; 0 1 2]
    @testset "NaN and infinities in reductions" begin
        f = a -> (maximum(a; dims = 1), minimum(a; dims = 2), sum(a; dims = 1), prod(a; dims = 2))
        check(f, X; expect = f, label = "reduce NaN")
        g = a -> (maximum(a), minimum(a), sum(a))
        check(g, Float64.(X); expect = g, label = "reduce all NaN")
    end
    @testset "integer overflow in reductions" begin
        check(a -> (sum(a; dims = 1, init = Int32(0)), prod(a; dims = 1, init = Int32(1))), Int32[typemax(Int32) 3; 1 typemin(Int32); 5 2]; label = "reduce overflow")
        check(a -> (any(a; dims = 1), all(a; dims = 1)), [true false; false false; true false]; label = "reduce bool")
    end
    @testset "a reduction over nothing gives the initial value" begin
        f = hlo(mlir(["tensor<2x0xf32>"], """
        %c = stablehlo.constant dense<0xFF800000> : tensor<f32>
        %0 = stablehlo.reduce(%arg0 init: %c) applies stablehlo.maximum across dimensions = [1] : (tensor<2x0xf32>, tensor<f32>) -> tensor<2xf32>
        """, ["tensor<2xf32>"], ["%0"]))
        check(f, zeros(Float32, 0, 2); label = "reduce empty")
    end
    @testset "several operands, results crossed" begin
        # the body's second result is made from the first accumulator: both read before either is written
        f = hlo(mlir(["tensor<5xf32>", "tensor<5xi32>"], """
        %c = stablehlo.constant dense<0xFF800000> : tensor<f32>
        %z = stablehlo.constant dense<0> : tensor<i32>
        %0:2 = stablehlo.reduce(%arg0 init: %c), (%arg1 init: %z) across dimensions = [0] : (tensor<5xf32>, tensor<5xi32>, tensor<f32>, tensor<i32>) -> (tensor<f32>, tensor<i32>)
          reducer(%a: tensor<f32>, %b: tensor<f32>) (%i: tensor<i32>, %j: tensor<i32>)  {
          %1 = stablehlo.compare GE, %a, %b, FLOAT : (tensor<f32>, tensor<f32>) -> tensor<i1>
          %2 = stablehlo.select %1, %a, %b : tensor<i1>, tensor<f32>
          %3 = stablehlo.select %1, %i, %j : tensor<i1>, tensor<i32>
          stablehlo.return %2, %3 : tensor<f32>, tensor<i32>
        }
        """, ["tensor<f32>", "tensor<i32>"], ["%0#0", "%0#1"]))
        check(f, Float32[1, 5, 2, 5, -1], Int32[10, 20, 30, 40, 50]; label = "argmax reducer")
    end
    @testset "reduce_window: strides, padding, dilations" begin
        f = hlo(mlir(["tensor<6x5xf32>"], """
        %c = stablehlo.constant dense<0.0> : tensor<f32>
        %0 = "stablehlo.reduce_window"(%arg0, %c) ({
        ^bb0(%a: tensor<f32>, %b: tensor<f32>):
          %1 = stablehlo.add %a, %b : tensor<f32>
          stablehlo.return %1 : tensor<f32>
        }) {window_dimensions = array<i64: 2, 3>, window_strides = array<i64: 2, 1>, base_dilations = array<i64: 2, 1>, window_dilations = array<i64: 3, 1>, padding = dense<[[2, 1], [0, 1]]> : tensor<2x2xi64>} : (tensor<6x5xf32>, tensor<f32>) -> tensor<6x4xf32>
        """, ["tensor<6x4xf32>"], ["%0"]))
        check(f, reshape(collect(Float32, 1:30), 5, 6); label = "reduce_window")
    end
    @testset "select_and_scatter" begin
        f = hlo(mlir(["tensor<4x4xf32>", "tensor<2x2xf32>"], """
        %c = stablehlo.constant dense<0.0> : tensor<f32>
        %0 = "stablehlo.select_and_scatter"(%arg0, %arg1, %c) ({
        ^bb0(%a: tensor<f32>, %b: tensor<f32>):
          %1 = stablehlo.compare GE, %a, %b : (tensor<f32>, tensor<f32>) -> tensor<i1>
          stablehlo.return %1 : tensor<i1>
        }, {
        ^bb0(%a: tensor<f32>, %b: tensor<f32>):
          %1 = stablehlo.add %a, %b : tensor<f32>
          stablehlo.return %1 : tensor<f32>
        }) {window_dimensions = array<i64: 2, 2>, window_strides = array<i64: 2, 2>} : (tensor<4x4xf32>, tensor<2x2xf32>, tensor<f32>) -> tensor<4x4xf32>
        """, ["tensor<4x4xf32>"], ["%0"]))
        check(f, Float32[1 5 2 2; 3 0 2 2; 7 7 -1 -4; 1 7 -2 -3], Float32[10 20; 30 40]; label = "select_and_scatter")
    end
    @testset "convolution: strides, dilations, reversal, groups" begin
        f = hlo(mlir(["tensor<2x7x4xf32>", "tensor<3x2x6xf32>"], """
        %0 = stablehlo.convolution(%arg0, %arg1) dim_numbers = [b, 0, f]x[0, i, o]->[b, 0, f], window = {stride = [2], pad = [[1, 2]], lhs_dilate = [2], rhs_dilate = [2], reverse = [true]} {batch_group_count = 1 : i64, feature_group_count = 2 : i64} : (tensor<2x7x4xf32>, tensor<3x2x6xf32>) -> tensor<2x6x6xf32>
        """, ["tensor<2x6x6xf32>"], ["%0"]))
        rng = Xoshiro(1)
        check(f, randn(rng, Float32, 4, 7, 2), randn(rng, Float32, 6, 2, 3); backends = BOTH, rtol = 1e-5, label = "convolution")
        g = hlo(mlir(["tensor<4x2x5x5xf32>", "tensor<4x2x3x3xf32>"], """
        %0 = stablehlo.convolution(%arg0, %arg1) dim_numbers = [b, f, 0, 1]x[o, i, 0, 1]->[b, f, 0, 1], window = {} {batch_group_count = 2 : i64, feature_group_count = 1 : i64} : (tensor<4x2x5x5xf32>, tensor<4x2x3x3xf32>) -> tensor<2x4x3x3xf32>
        """, ["tensor<2x4x3x3xf32>"], ["%0"]))
        check(g, randn(rng, Float32, 5, 5, 2, 4), randn(rng, Float32, 3, 3, 2, 4); backends = BOTH, rtol = 1e-5, label = "batch groups")
    end
end

@testset "empty and zero-dimensional arrays" begin
    check((a, b) -> vcat(a, b), zeros(Float32, 0), Float32[1, 2]; label = "vcat empty")
    check((a, b) -> a * b, zeros(Float32, 3, 0), zeros(Float32, 0, 2); label = "product over nothing")
    check(a -> (a .+ 1, a), zeros(Float32, 0, 3); label = "empty broadcast")
    check(a -> a .* 2, fill(3.5f0); label = "zero-dimensional")
    check(a -> (sum(a), a), Float32[1, 2, 3]; label = "number and argument returned")
    check(a -> (a, a, a .+ 1), Float32[1, 2, 3]; label = "one value returned twice")
    # an adjoint, a lazy reshape and a view are returned as the arrays they stand for
    M = reshape(collect(Float32, 1:6), 2, 3)
    check(a -> a', M; label = "adjoint returned")
    check(a -> (transpose(a), PermutedDimsArray(a, (2, 1)), view(a, 2:2, 1:3), reshape(a, 3, 2)), M; label = "wrappers returned")
    check((a, b) -> b, Float32[1, 2, 3], Int32[4, 5]; label = "unused argument")
end

@testset "control flow" begin
    @testset "while: values that swap" begin
        f = hlo(mlir(["tensor<3xf32>", "tensor<3xf32>", "tensor<i32>"], """
        %c0 = stablehlo.constant dense<0> : tensor<i32>
        %c1 = stablehlo.constant dense<1> : tensor<i32>
        %0:3 = stablehlo.while(%i = %c0, %a = %arg0, %b = %arg1) : tensor<i32>, tensor<3xf32>, tensor<3xf32>
         cond {
          %1 = stablehlo.compare LT, %i, %arg2, SIGNED : (tensor<i32>, tensor<i32>) -> tensor<i1>
          stablehlo.return %1 : tensor<i1>
        } do {
          %1 = stablehlo.add %i, %c1 : tensor<i32>
          %2 = stablehlo.add %a, %b : tensor<3xf32>
          stablehlo.return %1, %b, %2 : tensor<i32>, tensor<3xf32>, tensor<3xf32>
        }
        """, ["tensor<3xf32>", "tensor<3xf32>"], ["%0#1", "%0#2"]))
        g = (a, b, n) -> f(a, b, maximum(n))
        check(g, Float32[1, 2, 3], Float32[4, 5, 6], Int32[5]; more = ((Float32[1, 2, 3], Float32[4, 5, 6], Int32[0]), (Float32[1, 2, 3], Float32[4, 5, 6], Int32[3])), label = "while swap")
    end
    @testset "case: an index out of range takes the last branch" begin
        f = hlo(mlir(["tensor<i32>", "tensor<2xf32>"], """
        %0 = "stablehlo.case"(%arg0) ({
          stablehlo.return %arg1 : tensor<2xf32>
        }, {
          %1 = stablehlo.negate %arg1 : tensor<2xf32>
          stablehlo.return %1 : tensor<2xf32>
        }, {
          %1 = stablehlo.add %arg1, %arg1 : tensor<2xf32>
          stablehlo.return %1 : tensor<2xf32>
        }) : (tensor<i32>) -> tensor<2xf32>
        """, ["tensor<2xf32>"], ["%0"]))
        v = Float32[1, 2]
        check((i, x) -> f(maximum(i), x), Int32[0], v; more = Tuple((Int32[k], v) for k in (1, 2, 3, -1)), label = "case")
    end
end

@testset "sort" begin
    v = Float32[3, 7, -1, 0, 5, Inf, 3.5, -Inf, 2]
    check(a -> (sort(a), sortperm(a), sort(a; rev = true)), v; label = "sort")
    check(a -> (sort(a; dims = 1), sort(a; dims = 2)), Float32[3 1 2; 9 -4 0; 5 5 5; 1 0 1]; label = "sort dims")
    check(a -> (partialsort(a, 1:3), partialsort(a, 4)), v; label = "partialsort")
    topk = hlo(mlir(["tensor<2x6xf32>"], "%0, %1 = chlo.top_k(%arg0, k = 3) : tensor<2x6xf32> -> (tensor<2x3xf32>, tensor<2x3xi32>)", ["tensor<2x3xf32>", "tensor<2x3xi32>"], ["%0", "%1"]))
    check(topk, Float32[1 -0.0; 5 0; NaN 0; 5 -NaN; -Inf 2; 2 Inf]; label = "top_k")
    # two operands ordered by the first, NaN and equal keys among them, in a stable sort
    for (dir, dim) in (("LT", 0), ("GT", 0), ("LT", 1))
        t, i = "tensor<4x3xf32>", "tensor<4x3xi32>"
        check(hlo(mlir([t, i], """
        %0:2 = "stablehlo.sort"(%arg0, %arg1) ({
        ^bb0(%a: tensor<f32>, %b: tensor<f32>, %i: tensor<i32>, %j: tensor<i32>):
          %1 = stablehlo.compare $dir, %a, %b, TOTALORDER : (tensor<f32>, tensor<f32>) -> tensor<i1>
          stablehlo.return %1 : tensor<i1>
        }) {dimension = $dim : i64, is_stable = true} : ($t, $i) -> ($t, $i)
        """, [t, i], ["%0#0", "%0#1"])), Float32[1 NaN 1 0; 2 2 2 2; -0.0 0 -Inf -NaN], reshape(Int32.(1:12), 3, 4); label = "sort by key $dir $dim")
    end
    @test let rng = Xoshiro(3), x = randn(rng, 1000)
        check(sort, x; label = "sort 1000"); true
    end
end

@testset "linear algebra" begin
    rng = Xoshiro(7)
    for T in (Float32, Float64)
        A = randn(rng, T, 6, 6)
        S = Matrix(A * A' + 6I)
        B = randn(rng, T, 6, 3)
        rt = T === Float32 ? 1e-4 : 1e-11
        check(a -> triu(cholesky(Symmetric(a)).factors), S; rtol = rt, label = "cholesky")
        check((a, b) -> cholesky(Symmetric(a)) \ b, S, B; rtol = rt, label = "cholesky solve")
        check((a, b) -> (LowerTriangular(a) \ b, UpperTriangular(a) \ b, UnitLowerTriangular(a) \ b, LowerTriangular(a)' \ b), S, B; rtol = rt, label = "triangular solve")
    end
    for T in (Float32, Float64), n in (1, 5, 12)
        A = randn(rng, T, n, n)
        B = randn(rng, T, n, 2)
        check((a, b) -> (a \ b, inv(a)), A, B; rtol = T === Float32 ? 1e-3 : 1e-10, label = "solve $T $n")
        check(a -> (l = lu(a); (l.factors, l.ipiv, l.perm)), A; rtol = T === Float32 ? 1e-4 : 1e-11, label = "lu $T $n")
    end
    @testset "singular values: $T $m x $n" for T in (Float32, Float64), (m, n) in ((5, 5), (7, 3), (3, 6))
        rt = T === Float32 ? 1e-5 : 1e-13
        A = randn(rng, T, m, n)
        check(svdvals, A; rtol = 10rt, label = "svdvals")
        # vectors are determined up to their signs, so the factors are checked by what defines them
        # (of all sizes, and with values far apart; LAPACK's values, since XLA's CPU compiler is off by 1e-4 of them near floatmin)
        for scale in (floatmax(T) / 100, floatmin(T) * 100)
            check(svdvals, A .* scale; rtol = 10rt, label = "svdvals scaled", expect = svdvals)
        end
        far = T[i == j ? (1 / eps(T)^2)^(2 - i) / 2 : 0 for i in 1:m, j in 1:n]
        for M in (A, repeat(A[:, 1:1], 1, n), zeros(T, m, n), far, A .* T[j == 1 ? 1 / eps(T)^2 : 1 for i in 1:m, j in 1:n])
            art = WasmTarget.compile_reactant(a -> Reactant.Ops.svd(a)[1:3], M)
            U, S, Vt = run_artifact(art, [Any[M]])[1]
            r = min(m, n)
            @test size(U) == (m, r) && size(S) == (r,) && size(Vt) == (r, n)
            @test isapprox(U * Diagonal(S) * Vt, M; atol = 20rt * max(1, norm(M)))
            @test isapprox(U'U, I(r); atol = 20rt) && isapprox(Vt * Vt', I(r); atol = 20rt)
            @test issorted(S; rev = true) && all(>=(0), S)
        end
    end
    # not positive definite: XLA fills the factor with NaN
    f = hlo(mlir(["tensor<2x2xf32>"], "%0 = stablehlo.cholesky %arg0, lower = true : tensor<2x2xf32>", ["tensor<2x2xf32>"], ["%0"]))
    check(x -> isnan.(diag(f(x))), Float32[1 2; 2 1]; label = "cholesky of an indefinite matrix")
    batch = hlo(mlir(["tensor<2x3x3xf64>", "tensor<2x3x2xf64>"], """
    %0 = "stablehlo.triangular_solve"(%arg0, %arg1) {left_side = true, lower = true, unit_diagonal = false, transpose_a = #stablehlo<transpose TRANSPOSE>} : (tensor<2x3x3xf64>, tensor<2x3x2xf64>) -> tensor<2x3x2xf64>
    """, ["tensor<2x3x2xf64>"], ["%0"]))
    check(batch, randn(rng, 3, 3, 2) .+ reshape(Matrix(4.0I, 3, 3), 3, 3, 1), randn(rng, 2, 3, 2); rtol = 1e-11, label = "batched triangular solve")
end

@testset "fft" begin
    rng = Xoshiro(5)
    for n in (1, 2, 7, 12, 16, 30, 101, 128)
        c = randn(rng, ComplexF64, n, 2)
        ty = "tensor<2x$(n)xcomplex<f64>>"
        check(hlo(mlir([ty], """
        %0 = stablehlo.fft %arg0, type = FFT, length = [$n] : ($ty) -> $ty
        %1 = stablehlo.fft %arg0, type = IFFT, length = [$n] : ($ty) -> $ty
        """, [ty, ty], ["%0", "%1"])), c; rtol = 1e-11, label = "fft $n")
        h = "tensor<2x$(n ÷ 2 + 1)xcomplex<f64>>"
        r = "tensor<2x$(n)xf64>"
        check(hlo(mlir([r], """
        %0 = stablehlo.fft %arg0, type = RFFT, length = [$n] : ($r) -> $h
        %1 = stablehlo.fft %0, type = IRFFT, length = [$n] : ($h) -> $r
        """, [h, r], ["%0", "%1"])), randn(rng, n, 2); rtol = 1e-11, label = "rfft $n")
    end
    ty = "tensor<3x4x5xcomplex<f32>>"
    check(hlo(mlir([ty], "%0 = stablehlo.fft %arg0, type = FFT, length = [4, 5] : ($ty) -> $ty", [ty], ["%0"])), randn(rng, ComplexF32, 5, 4, 3); rtol = 1e-5, label = "fft 2-D")
end

@testset "random bits: $alg" for (alg, words) in (("PHILOX", 2), ("PHILOX", 3), ("THREE_FRY", 2), ("DEFAULT", 2))
    for (T, n) in (("ui32", 10), ("ui64", 7), ("ui32", 1), ("ui16", 9), ("ui8", 5))
        s = "tensor<$(words)xui64>"
        f = hlo(mlir([s], "%0, %1 = stablehlo.rng_bit_generator %arg0, algorithm = $alg : ($s) -> ($s, tensor<$(n)x$T>)", [s, "tensor<$(n)x$T>"], ["%0", "%1"]))
        check(f, UInt64[0x0123456789abcdef, 0xfffffffffffffffe, 0x0f1e2d3c4b5a6978][1:words]; label = "$alg $T")
    end
end
