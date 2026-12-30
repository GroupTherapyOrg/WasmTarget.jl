# What the bridge does not compile is refused while lowering, by the operation's name.

@testset "refusals" begin
    t = "tensor<3xf32>"
    x = Float32[1, 2, 3]
    one_op(body, val = "%0") = hlo(mlir([t], body, [t], [val]))
    @testset "a custom call" begin
        @test refused(one_op("%0 = stablehlo.custom_call @my_target(%arg0) : ($t) -> $t"), x; words = ("custom_call @my_target", "native runtime"))
    end
    @testset "a random number with hidden state" begin
        f = hlo(mlir(["tensor<f32>", "tensor<f32>"], """
        %s = stablehlo.constant dense<[3]> : tensor<1xi64>
        %0 = stablehlo.rng %arg0, %arg1, %s, distribution = UNIFORM : (tensor<f32>, tensor<f32>, tensor<1xi64>) -> $t
        """, [t], ["%0"]))
        @test refused(f, fill(0f0), fill(1f0); words = ("stablehlo.rng", "ReactantRNG"))
    end
    @testset "BFloat16" begin
        b = "tensor<3xbf16>"
        f = one_op("""
        %0 = stablehlo.convert %arg0 : ($t) -> $b
        %1 = stablehlo.exponential %0 : $b
        %2 = stablehlo.convert %1 : ($b) -> $t
        """, "%2")
        @test refused(f, x; words = ("BFloat16", "Float32"))
    end
    @testset "a size known at run time" begin
        f = hlo(mlir([t, "tensor<1xi32>"], """
        %0 = stablehlo.dynamic_iota %arg1, dim = 0 : (tensor<1xi32>) -> tensor<?xf32>
        %c = stablehlo.constant dense<0.0> : tensor<f32>
        %1 = stablehlo.reduce(%0 init: %c) applies stablehlo.add across dimensions = [0] : (tensor<?xf32>, tensor<f32>) -> tensor<f32>
        """, ["tensor<f32>"], ["%1"]))
        @test refused(f, x, Int32[3]; words = ("dynamic_iota", "only at run time"))
    end
    @testset "an operation with no lowering" begin
        @test refused(one_op("%0 = stablehlo.reduce_precision %arg0, format = e5m2 : $t"), x; words = ("reduce_precision",))
    end
    @testset "the line it comes from" begin
        function sorting_layer(a)
            return sort(a .* 2)   # the line named below
        end
        line = findfirst(l -> occursin("the line named below", l), readlines(@__FILE__))
        @test refused(a -> sorting_layer(a) .+ 1, x; backend = :webgpu, words = ("stablehlo.sort", "sorting_layer at $(@__FILE__):$line"))
    end
end
